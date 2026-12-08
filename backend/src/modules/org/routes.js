const express = require('express');
const { z } = require('zod');
const { crudRouter } = require('../../lib/crud');

const r = express.Router();

const dept = z.object({
  name: z.string().trim().min(2).max(80),
  description: z.string().trim().max(300).optional().nullable(),
  is_active: z.boolean().optional(),
});
const desig = z.object({
  name: z.string().trim().min(2).max(80),
  department_id: z.string().uuid().optional().nullable(),
  is_active: z.boolean().optional(),
});

r.use('/departments', crudRouter({
  table: 'departments', module: 'departments', entity: 'department',
  createSchema: dept, searchCols: ['name'], filters: ['is_active'], orderBy: 'name', ascending: true,
}));
r.use('/designations', crudRouter({
  table: 'designations', module: 'departments', entity: 'designation',
  select: '*, department:departments(id,name)',
  createSchema: desig, searchCols: ['name'], filters: ['department_id', 'is_active'], orderBy: 'name', ascending: true,
}));

module.exports = r;
