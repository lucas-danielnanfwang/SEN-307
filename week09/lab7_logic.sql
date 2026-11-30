-- ============================================================
-- VUA-SEN307 Week 9 Practical - Lab 7: Views, Stored Procedures, Triggers
-- Student: Lucas Daniel Nanfwang
-- ============================================================
USE sen307_<VUG/SEN/24/11431>;

-- ============================================================
-- PART 1: VIEW
-- ============================================================
CREATE OR REPLACE VIEW student_course_summary AS
SELECT s.student_id, s.matric_no, s.full_name,
       COUNT(e.course_id) AS total_courses
FROM Student s
LEFT JOIN Enrolment e ON s.student_id = e.student_id
GROUP BY s.student_id, s.matric_no, s.full_name;

-- Use it like a table
SELECT * FROM student_course_summary ORDER BY total_courses DESC;

-- Your turn: students with 3 or more courses
SELECT * FROM student_course_summary
WHERE total_courses >= 3
ORDER BY total_courses DESC;

/* Why a view is better than copying the JOIN into every query:
   1. Reuse: the JOIN/GROUP BY is written once, and every query just
      says SELECT ... FROM student_course_summary.
   2. Maintainability: if the logic changes (e.g. a new column), I edit
      the view in one place and every query using it is updated.
   3. Fewer mistakes: no risk of copying the JOIN wrongly or forgetting
      the LEFT JOIN / GROUP BY in some queries.
   4. Simplicity and security: users see a simple "table" and can be
      given access to the view without access to the base tables.
   A view stores no data of its own, so it always shows current data. */

-- ============================================================
-- PART 2: STORED PROCEDURE
-- ============================================================
DROP PROCEDURE IF EXISTS enroll_student;

DELIMITER //

CREATE PROCEDURE enroll_student(IN p_student_id INT, IN p_course_id INT)
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM Enrolment
        WHERE student_id = p_student_id AND course_id = p_course_id
    ) THEN
        INSERT INTO Enrolment (student_id, course_id)
        VALUES (p_student_id, p_course_id);
        SELECT 'Enrolment successful' AS message;
    ELSE
        SELECT 'Student is already registered for this course' AS message;
    END IF;
END //

DELIMITER ;

-- Tests (change the IDs to a student/course pair NOT yet enrolled)
CALL enroll_student(19, 2);   -- expected: Enrolment successful
CALL enroll_student(19, 2);   -- expected: Student is already registered for this course

-- ============================================================
-- PART 3: TRIGGER (maximum capacity of 40 per course per session)
-- ============================================================
DROP TRIGGER IF EXISTS trg_enrolment_capacity;

DELIMITER //

CREATE TRIGGER trg_enrolment_capacity
BEFORE INSERT ON Enrolment
FOR EACH ROW
BEGIN
    DECLARE current_count INT;

    SELECT COUNT(*) INTO current_count
    FROM Enrolment
    WHERE course_id = NEW.course_id
      AND academic_session <=> NEW.academic_session;  -- NULL-safe comparison

    IF current_count >= 40 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Enrolment rejected: course has reached its maximum capacity of 40 students';
    END IF;
END //

DELIMITER ;

-- ============================================================
-- PART 4: TEST THE TRIGGER, THEN CLEAN UP
-- ============================================================

-- 1. Create 40 temporary test students
SET SESSION cte_max_recursion_depth = 1000;

INSERT INTO Student (matric_no, full_name)
WITH RECURSIVE seq(n) AS (
    SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 40
)
SELECT CONCAT('CAP', LPAD(n, 4, '0')), CONCAT('Capacity Test ', n) FROM seq;

-- 2. Fill course 3 up to exactly 40 students
SET @needed = 40 - (SELECT COUNT(*) FROM Enrolment WHERE course_id = 3);

PREPARE fill FROM
  'INSERT INTO Enrolment (student_id, course_id)
   SELECT student_id, 3 FROM Student
   WHERE matric_no LIKE ''CAP%'' ORDER BY student_id LIMIT ?';
EXECUTE fill USING @needed;
DEALLOCATE PREPARE fill;

SELECT COUNT(*) AS students_in_course_3 FROM Enrolment WHERE course_id = 3;  -- expected: 40

-- 3. The 41st enrolment must be rejected by the trigger
--    (CAP0040 was not enrolled above because the course was already partly full)
SET @cap40 = (SELECT student_id FROM Student WHERE matric_no = 'CAP0040');
CALL enroll_student(@cap40, 3);
-- expected: Error 1644: Enrolment rejected: course has reached its maximum capacity of 40 students

-- 4. Remove the temporary test data
SET SQL_SAFE_UPDATES = 0;

DELETE FROM Enrolment
WHERE student_id IN (SELECT student_id FROM Student WHERE matric_no LIKE 'CAP%');

DELETE FROM Student WHERE matric_no LIKE 'CAP%';

SET SQL_SAFE_UPDATES = 1;

-- Confirm cleanup (expected: 0)
SELECT COUNT(*) AS leftover_cap_students FROM Student WHERE matric_no LIKE 'CAP%';
